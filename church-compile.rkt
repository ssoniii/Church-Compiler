#lang racket

;; CIS352
;; Project 4: A church-compiler: Scheme -> Lambda-calculus
;; see README.md

(provide church-compile
         ; provided conversions:
         church->nat
         church->bool
         church->listof)

;; Input language:
;
; e ::= (letrec ([x (lambda (x ...) e)]) e)    
;     | (let ([x e] ...) e)  
;     | (let* ([x e] ...) e)
;     | (lambda (x ...) e)
;     | (e e ...)    
;     | x  
;     | (and e ...) | (or e ...)
;     | (if e e e)
;     | (prim e) | (prim e e)
;     | datum
; datum ::= nat | (quote ()) | #t | #f 
; nat ::= 0 | 1 | 2 | ... 
; x is a symbol
; prim is a primitive operation in list prims
; The following are *extra credit*: -, =, sub1  
(define prims '(+ * - = add1 sub1 cons car cdr null? not zero?))

; This input language has semantics identical to Scheme / Racket, except:
;   + You will not be provided code that yields any kind of error in Racket
;   + You do not need to treat non-boolean values as #t at if, and, or forms
;   + primitive operations are either strictly unary (add1 sub1 null? zero? not car cdr), 
;                                           or binary (+ - * = cons)
;   + There will be no variadic functions or applications---but any fixed arity is allowed

;; Output language (you must produce a quoted expression satisfying this grammar):
;;
;; e ::= (lambda (x) e)
;;     | (e e)
;;     | x
;;
;; also as interpreted by Racket

;; Decoding to Racket

;; Using the following decoding functions:

; A church-encoded nat is a function taking an f, and x, returning (f^n x)
(define (church->nat c-nat)
  ((c-nat add1) 0))

; A church-encoded bool is a function taking a true-thunk and false-thunk,
;   returning (true-thunk) when true, and (false-thunk) when false
(define (church->bool c-bool)
  ((c-bool (lambda (_) #t)) (lambda (_) #f)))

; A church-encoded cons-cell is a function taking a when-cons callback, and a when-null callback (thunk),
;   returning when-cons applied on the car and cdr elements
; A church-encoded cons-cell is a function taking a when-cons callback, and a when-null callback (thunk),
;   returning the when-null thunk, applied on a dummy value (arbitrary value that will be thrown away)
(define ((church->listof T) c-lst)
  ; when it's a pair, convert the element with T, and the tail with (church->listof T)
  ((c-lst (lambda (a) (lambda (b) (cons (T a) ((church->listof T) b)))))
   ; when it's null, return Racket's null
   (lambda (_) '())))


;; Write your church-compiling code below:

;; (churchify e) churchify recursively walks over e and converts each
;; expression in the input language (defined above, see "input
;; language") to an equivalent (when converted back via each
;; church->XYZ) expression in the lambda calculus (defined above, see
;; "output language")
;;
;; note: both the input and output will be quoted expressions--the
;; test scripts will use Racket's eval to turn them into Racket
;; lambdas.

;; Helper functions for Church encodings
(define (build-church-numeral n)
  (if (zero? n)
      'x
      `(f ,(build-church-numeral (sub1 n)))))

(define (curry-params params body)
  (foldr (lambda (p acc) `(lambda (,p) ,acc)) body params))

(define (apply-multiple fun args)
  (foldl (lambda (a f) `(,f ,a)) fun args))

;; Church encodings for basic constructs
(define ch:TRUE '(lambda (trueBranch) (lambda (falseBranch) (trueBranch 0))))
(define ch:FALSE '(lambda (trueBranch) (lambda (falseBranch) (falseBranch 0))))
(define ch:nil '(lambda (onCons) (lambda (onNull) (onNull 0))))

;; Main churchify function
(define (churchify e)
  (match e
         [`(letrec ([,f (lambda ,args ,e0)]) ,e1)
          (churchify
           `(let ([,f (Y (lambda (,f) ,(curry-params args (churchify e0))))]) ,e1))]
         
         [`(let () ,e1)
          (churchify e1)]
         
         [`(let ([,xs ,e0s] ...) ,e1)
          (churchify `((lambda ,xs ,e1) ,@e0s))]
         
         [`(let* () ,e1)
          (churchify e1)]
         
         [`(let* ([,x0 ,e0] ,rest ...) ,e1)
          (churchify `(let ([,x0 ,e0])
                       (let* ,rest ,e1)))]
         
         [`(lambda () ,e0)
          `(lambda (plcehd) ,(churchify e0))]
         
         [`(lambda (,x) ,e0)
          `(lambda (,x) ,(churchify e0))]
         
         [`(lambda (,x . ,rest) ,e0)
          (curry-params (cons x rest) (churchify e0))]
         
         [`(and) (churchify '#t)]
         
         [`(and ,e0 ,rest ...)
          (churchify `(if ,e0 (and ,@rest) #f))]
         
         [`(or) (churchify '#f)]
         
         [`(or ,e0 ,rest ...)
          (churchify `(if ,e0 #t (or ,@rest)))]
         
         [`(if ,e0 ,e1 ,e2)
          (apply-multiple (churchify e0)
                        (list `(lambda (_) ,(churchify e1))
                             `(lambda (_) ,(churchify e2))))]
         
         [(? symbol? x) x]
         
         [(? natural? nat)
          (if (zero? nat)
              '(lambda (f) (lambda (x) x))
              `(lambda (f) (lambda (x) ,(build-church-numeral nat))))]
         
         [''() 'null]
         
         [#t 'TRUE]
         
         [#f 'FALSE]
         
         [`(,fun)
          (churchify fun)]
         
         [`(,fun ,arg)
          (apply-multiple (churchify fun) (list (churchify arg)))]
         
         [`(,fun ,arg ,rest ...)
          (apply-multiple (churchify fun) (map churchify (cons arg rest)))]))

;; Church encodings for primitive operations
(define ch:add1 '(lambda (num) (lambda (func init) (func ((num func) init)))))

(define ch:+ '(lambda (num1 num2)
                (lambda (func init)
                  ((num2 func) ((num1 func) init)))))

(define ch:* '(lambda (num1 num2)
                (lambda (func)
                  (lambda (init)
                    ((num1 (num2 func)) init)))))

(define ch:cons '(lambda (head tail)
                  (lambda (onCons onNull)
                    ((onCons head) tail))))

(define ch:car '(lambda (pair)
                  ((pair 
                    (lambda (h t) h))
                    (lambda (_) null))))

(define ch:cdr '(lambda (pair)
                  ((pair 
                    (lambda (h t) t))
                    (lambda (_) null))))

(define ch:null? '(lambda (list) ((list (lambda (head tail) FALSE)) TRUE)))

(define ch:not '(lambda (bool) ((bool FALSE) TRUE)))

(define ch:zero? '(lambda (num) ((num (lambda (_) FALSE)) TRUE)))

(define ch:sub1 '(lambda (n)
                   ((n (lambda (g) (lambda (h) (h (g (lambda (x) x))))))
                    (lambda (u) (lambda (x) x))
                    (lambda (u) u))))

(define ch:- '(lambda (m n)
                ((n (lambda (n) 
                     (lambda (f)
                       (lambda (x)
                         ((n (lambda (g) (lambda (h) (h (g f)))))
                          (lambda (u) x)
                          (lambda (u) u))))))
                 m)))

(define ch:= '(lambda (m n)
                ((lambda (diff)
                   ((ch:and (ch:zero? (ch:- m n)))
                          (ch:zero? (ch:- n m))))
                 (ch:- m n))))

;; Improved Y combinator for better recursion handling
(define Y-combinator
  '((lambda (f)
      ((lambda (x) (f (lambda (y) ((x x) y))))
       (lambda (x) (f (lambda (y) ((x x) y))))))
    (lambda (f)
      (lambda (n)
        ((n f) (lambda (x) x))))))

;; Main compiler function
(define (church-compile program)
  (churchify
   `(let ([+ ,ch:+]
          [* ,ch:*]
          [cons ,ch:cons]
          [car ,ch:car]
          [cdr ,ch:cdr]
          [null? ,ch:null?]
          [not ,ch:not]
          [zero? ,ch:zero?]
          [add1 ,ch:add1]
          [sub1 ,ch:sub1]
          [- ,ch:-]
          [= ,ch:=]
          [null ,ch:nil]
          [TRUE ,ch:TRUE]
          [FALSE ,ch:FALSE]
          [Y ,Y-combinator])
      ,program)))