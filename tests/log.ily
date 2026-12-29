% Makes LilyPond log what it plays and draws, for `compare.nim`. That goes to a file of its own,
% because error messages can end up in the middle of a line. For `-o some/name`, that is
% `some/name.log`. Each line is one of these, where SCORE is a number and AT is the time since the
% beginning of the score:
%
%   SCORE note|rest|skip AT LENGTH PITCH BAR POSITION KEY CLEF
%   SCORE tie AT PITCH AT PITCH
%   SCORE barline AT GLYPH
%   SCORE ending AT NUMBERS

#(define score-number 0)

#(define log-file (open-output-file (string-append (ly:parser-output-name) ".log")))

#(define (log what . values)
  (format log-file "~a ~a~{ ~a~}\n" score-number what values)
  (force-output log-file))

#(define (now context) (ly:moment-main (ly:context-current-moment context)))

% Such as `C4/1` for a C sharp, with the octave and the alteration as in MusicXML.
#(define (pitch-name event)
  (let ((pitch (ly:event-property event 'pitch)))
   (format #f "~a~a/~a"
    (string-ref "CDEFGAB" (ly:pitch-notename pitch))
    (+ 4 (ly:pitch-octave pitch))
    (* 2 (ly:pitch-alteration pitch)))))

#(define (log-event context what event pitch)
  (define (property name) (ly:context-property context name 0))
  (log what (now context) (ly:moment-main (ly:event-length event)) pitch
   (property 'currentBarNumber)
   (ly:moment-main (property 'measurePosition))
   ; The number of sharps, or of flats below zero.
   (* 2 (apply + (map cdr (ly:context-property context 'keyAlterations '()))))
   (format #f "~a/~a/~a"
    (property 'clefGlyph) (property 'clefPosition) (property 'clefTransposition))))

#(define (log-music context)
  (let ((ties '()))
   (make-engraver
    (listeners
     ((note-event engraver event) (log-event context 'note event (pitch-name event)))
     ((rest-event engraver event) (log-event context 'rest event '-))
     ((multi-measure-rest-event engraver event) (log-event context 'rest event '-))
     ((skip-event engraver event) (log-event context 'skip event '-)))
    (acknowledgers
     ((tie-interface engraver grob source) (set! ties (cons grob ties))))
    ; Only now, LilyPond knows which ties have a note at both ends.
    ((finalize engraver)
     (for-each
      (lambda (tie)
       (let ((left (and (grob::is-live? tie) (ly:spanner-bound tie LEFT)))
             (right (and (grob::is-live? tie) (ly:spanner-bound tie RIGHT))))
        (if (and (ly:grob? left) (grob::has-interface left 'note-head-interface)
                 (ly:grob? right) (grob::has-interface right 'note-head-interface))
         (log 'tie
          (ly:moment-main (grob::when left)) (pitch-name (event-cause left))
          (ly:moment-main (grob::when right)) (pitch-name (event-cause right))))))
      ties)))))

#(define (log-signs context)
  (make-engraver
   ((initialize engraver) (set! score-number (1+ score-number)))
   (acknowledgers
    ((bar-line-interface engraver grob source)
     (log 'barline (now context) (ly:grob-property grob 'glyph '-)))
    ((volta-bracket-interface engraver grob source)
     (log 'ending (now context)
      (string-join
       (map number->string (ly:event-property (event-cause grob) 'volta-numbers '()))
       ","))))))

\layout {
  \context { \Score \consists #log-signs }
  \context { \Voice \consists #log-music }
}
